//! 🚨★★★**WHERE A SOUND STARTS — SAID ONCE, COUNTED IN ONE PLACE** (user
//! 2026-10-09, board sound-lands-on-its-exact-sample-Q3 · Q4).
//!
//! An encoder puts frames of its own before the sound (priming), and a
//! decoder hands them back unless something takes them off: half a frame of
//! animation late at 48 kHz, more for Apple's encoder. What is taken off is
//! decided here, from the file — a movie's edit list or the note iTunes
//! leaves in it, an MP3's LAME tag — and where the format has no place to
//! say it, from the format's standard delay (an MP3 without the tag: 1,105,
//! LAME's own; AAC's: 1,024, one frame). The bundled decoders are told to
//! take nothing off themselves (`bundled`), so all of it is taken here. A
//! decoder that already took some off says how much ([Start::taken]), and
//! only the rest is taken: AudioToolbox, which trims by a packet table of
//! its own, is told to trim nothing where this part reads the start, and
//! says what it took of anything else (`os::audio_toolbox`).
//!
//! A MOVIE THAT SAYS NOTHING — no edit list on its sound track, and no note
//! of iTunes' — takes the standard of its sound's format off too (user
//! 2026-10-09, Q6: 「Q3 그대로 — 말하지 않는 MP4 · MOV 도 1,024 를 걷는다」),
//! unless Media Foundation wrote it (Q7: 「윈도 기록기의 표지가 있으면 걷지
//! 않는다」): its sink writer puts no edit list in and its sound is already
//! in place — this app's own exports, 48 kHz and 44.1 kHz, and the test
//! movie, measured 2026-10-09 — and it marks every movie it writes
//! ([MEDIA_FOUNDATION_MARK]). The mark is the writer's own name for itself,
//! not a guess from the sound.
//! ↩️2026-11-10: this app's own exports are no longer among the movies that
//! say nothing — the export puts a frame before its sound and writes the
//! edit list that takes it off (유저, board
//! an-mp4-reopened-loses-its-first-9-ms-of-sound-Q2; native/video
//! `export/edit_list.rs`), and a list is asked before the mark is. What Q7
//! still covers is every other movie the sink writer wrote, and this app's
//! exports from before.
//!
//! 🚨**A SOUND THAT COMES IN LATER THAN ITS PICTURES COMES IN LATER HERE**
//! (card a-movies-late-sound-lands-at-its-start, 2026-12-25). A movie says
//! it by an empty edit before the sound's own: it holds the track back on
//! the movie's timeline. As long is silence, before the sound's first frame
//! ([Start::late]) — in the sound itself, so that it, its wave and an export
//! are late alike. ↩️The empty edit was passed over as being where the sound
//! is PLACED, and nothing placed it: a sound half a second late was heard
//! half a second before what it belongs to.

use crate::container::Container;

/// The standard delays, for a file that does not say its own. An MP3's is
/// LAME's: 576 encoder frames and the decoder's 529. AAC's is one frame — a
/// bare ADTS stream's, and a movie's that says nothing.
pub(crate) const MP3_STANDARD_LEAD: i64 = 1105;
pub(crate) const AAC_STANDARD_LEAD: i64 = 1024;

/// Where a decoded sound starts and how long it runs, in frames of what the
/// decoder hands back.
#[derive(Clone, Copy, Debug, PartialEq)]
pub(crate) struct Start {
    /// Frames before the sound: what the file says, or its format's standard.
    pub(crate) lead: i64,
    /// Of [lead](Start::lead), the frames the decoder already took off
    /// itself.
    pub(crate) taken: i64,
    /// Frames of sound after the lead, or -1: everything that came.
    pub(crate) keep: i64,
    /// Frames of silence before the sound: how much later than its movie's
    /// pictures it comes in.
    pub(crate) late: i64,
}

impl Start {
    /// The frames still to take off the front: the lead less what the
    /// decoder took, and never fewer than none.
    pub(crate) fn left_to_take(&self) -> i64 {
        (self.lead - self.taken).max(0)
    }
}

impl Default for Start {
    /// No file a bundled decoder reads puts frames of its own before its
    /// sound but an MP3, whose opener counts its lead.
    fn default() -> Start {
        Start { lead: 0, taken: 0, keep: -1, late: 0 }
    }
}

pub(crate) fn big_endian(bytes: &[u8]) -> u64 {
    bytes.iter().fold(0, |value, &byte| value << 8 | u64::from(byte))
}

/// A box of an ISO or QuickTime file: its type, where its body starts and
/// one past its end.
#[derive(Clone, Copy)]
pub(crate) struct Atom {
    pub(crate) kind: [u8; 4],
    pub(crate) body: i64,
    pub(crate) end: i64,
}

/// The box at `at`, when a whole one fits before `end` — its head read as
/// every walker of this engine reads one (`media::iso_box`).
///
/// ⛔A size of 0 — 「to the end of the file」, which the format allows the
/// last box — is no box here: Media Foundation refuses a movie whose movie
/// box says it (measured 2026-10-09), so a reading of it would be a branch
/// nothing here can ask, and such a movie keeps what the decoder gave.
pub(crate) fn box_at(container: &Container, at: i64, end: i64) -> Option<Atom> {
    let mut bytes = [0u8; 16];
    let have = usize::try_from(end - at).ok()?.min(bytes.len());
    if have < 8 || !container.read_all_at(at, &mut bytes[..have]) {
        return None;
    }
    let head = media::iso_box::head(&bytes[..have]).filter(|head| !head.runs_to_the_end())?;
    let size = head.size_in((end - at) as u64)?;
    Some(Atom { kind: head.kind, body: at + head.bytes as i64, end: at + size as i64 })
}

/// The first box of `kind` directly inside `[start, end)`.
pub(crate) fn box_find(container: &Container, start: i64, end: i64, kind: &[u8; 4]) -> Option<Atom> {
    let mut at = start;
    while let Some(atom) = box_at(container, at, end) {
        if &atom.kind == kind {
            return Some(atom);
        }
        at = atom.end;
    }
    None
}

/// What a movie header (`mvhd`) or a media header (`mdhd`) says of its
/// clock: its ticks a second, and how many of them it runs — each 0 where it
/// does not say. At the same place in both: after the dates, which version 1
/// makes 64-bit, as it makes the length.
#[derive(Clone, Copy, Default)]
pub(crate) struct Clock {
    pub(crate) scale: u32,
    lasts: u64,
}

fn clock(container: &Container, header: &Atom) -> Clock {
    let mut bytes = [0u8; 32];
    let have = (header.end - header.body).min(32) as usize;
    if have < 24 || !container.read_all_at(header.body, &mut bytes[..have]) {
        return Clock::default();
    }
    let (scale, lasts) = if bytes[0] == 1 { (20, 24..32) } else { (12, 16..20) };
    let lasts = if lasts.end <= have { big_endian(&bytes[lasts]) } else { 0 };
    Clock { scale: big_endian(&bytes[scale..scale + 4]) as u32, lasts }
}

/// `value` ticks at `scale` as frames at `rate`, to the nearest frame.
fn ticks_to_frames(value: i64, scale: u32, rate: i32) -> i64 {
    ((value as f64 * f64::from(rate)) / f64::from(scale) + 0.5) as i64
}

/// Whether `head`'s second word is one of the boxes a QuickTime movie can
/// open with — `ftyp` is the ISO file's first box, and the older movies
/// start with whatever the editor wrote first.
///
/// ⚠️Not the question `container_of` (native/video `decode/apple.rs`; ↩️the
/// C's `qa_apple_container_type`, gone in the connection round) answers:
/// that one is handed a movie and names its kind. Two heads read, two
/// questions — a third reader is the time to make them one.
pub(crate) fn head_is_a_movie_box(head: &[u8; 8]) -> bool {
    [b"ftyp", b"moov", b"mdat", b"wide", b"free", b"skip", b"pnot"].iter().any(|kind| head[4..] == kind[..])
}

/// Whether the MP3 decoder may be handed `container`, by its first bytes.
///
/// It is the one decoder in the chain that says yes to anything — its
/// frame-sync scan finds frames in the quiet stretches of uncompressed
/// sound — so a head that names another container keeps it away: a WAV's
/// own first words (`RIFF` · `RIFX` · `RF64` · W64's `riff` · AIFF's
/// `FORM`), FLAC's `fLaC`, ogg's `OggS`, a QuickTime box (MP4 · MOV · M4A ·
/// 3GP). Nothing else is gated: the other decoders recognize their own
/// containers and refuse the rest, and a head nobody knows, an MP3's among
/// them, runs the whole chain.
///
/// ⛔Not a mask of every bundled decoder per head, the user's table written
/// out row by row (「ID3 · MPEG sync → MP3」 and the rest). The rows for the
/// strict decoders would change nothing but one thing, and break it: the
/// FLAC reader skips an ID3 tag, so 「ID3 → MP3 only」 takes a tagged FLAC
/// away from the one decoder that reads it.
pub(crate) fn mp3_may_try(container: &Container) -> bool {
    let head = container.head();
    let others = [b"RIFF", b"RIFX", b"RF64", b"riff", b"FORM", b"fLaC", b"OggS"];
    !others.iter().any(|other| head[..4] == other[..]) && !head_is_a_movie_box(&head)
}

/// Where the bytes after a leading ID3v2 tag start — 0 when there is none.
/// The tag's size is four 7-bit bytes, a footer ten more.
pub(crate) fn past_id3(container: &Container) -> i64 {
    let mut head = [0u8; 10];
    container.read_at(0, &mut head);
    if &head[..3] != b"ID3" {
        return 0;
    }
    let size = head[6..10].iter().fold(0i64, |size, &byte| size << 7 | i64::from(byte & 0x7F));
    10 + size + if head[5] & 0x10 != 0 { 10 } else { 0 }
}

/// A movie's first sound track — the one that answers, whatever it says:
/// its `trak` and `mdia` boxes, the media information and sample table in
/// them (`minf` · `stbl`), the movie's clock and the media's time scale (0:
/// not said), and the movie box they are in, whose user data iTunes leaves
/// its note in.
pub(crate) struct MovieSound {
    pub(crate) moov: Atom,
    pub(crate) trak: Atom,
    pub(crate) minf: Atom,
    pub(crate) stbl: Atom,
    pub(crate) movie: Clock,
    pub(crate) media_scale: u32,
}

/// The tracks of `moov` whose media says it is `handler` — its `hdlr`'s
/// handler: `soun` for sound, `vide` for pictures — in order, each its
/// `trak` and the `mdia` in it.
fn tracks(container: &Container, moov: Atom, handler: &[u8; 4]) -> impl Iterator<Item = (Atom, Atom)> {
    let mut at = moov.body;
    let boxes = std::iter::from_fn(move || {
        let atom = box_at(container, at, moov.end)?;
        at = atom.end;
        Some(atom)
    });
    boxes.filter(|atom| &atom.kind == b"trak").filter_map(move |trak| {
        let mdia = box_find(container, trak.body, trak.end, b"mdia")?;
        let hdlr = box_find(container, mdia.body, mdia.end, b"hdlr")?;
        let mut said = [0u8; 12];
        (container.read_all_at(hdlr.body, &mut said) && &said[8..] == handler).then_some((trak, mdia))
    })
}

/// The first sound track of the `size` bytes of movie, or None when it has
/// none.
pub(crate) fn first_sound(container: &Container, size: i64) -> Option<MovieSound> {
    let moov = box_find(container, 0, size, b"moov")?;
    let mvhd = box_find(container, moov.body, moov.end, b"mvhd")?;
    tracks(container, moov, b"soun").find_map(|(trak, mdia)| {
        let minf = box_find(container, mdia.body, mdia.end, b"minf")?;
        let stbl = box_find(container, minf.body, minf.end, b"stbl")?;
        let media_scale =
            box_find(container, mdia.body, mdia.end, b"mdhd").map_or(0, |mdhd| clock(container, &mdhd).scale);
        Some(MovieSound { moov, trak, minf, stbl, movie: clock(container, &mvhd), media_scale })
    })
}

/// One edit of a track's list: how long it lasts, in ticks of the movie's
/// clock, and where in the media it starts, in the media's — below 0 for an
/// empty one, which plays nothing for as long as it lasts.
struct Edit {
    lasts: i64,
    starts: i64,
}

/// The edits of `trak`'s list, in order, as far as they read — none where
/// it has no list.
fn edits(container: &Container, trak: &Atom) -> impl Iterator<Item = Edit> {
    let elst = box_find(container, trak.body, trak.end, b"edts")
        .and_then(|edts| box_find(container, edts.body, edts.end, b"elst"));
    let mut head = [0u8; 8];
    let elst = elst.filter(|elst| container.read_all_at(elst.body, &mut head));
    let wide = head[0] == 1;
    let bytes: i64 = if wide { 20 } else { 12 };
    let entry = move |elst: Atom, index: u32| {
        let at = elst.body + 8 + i64::from(index) * bytes;
        let mut entry = [0u8; 20];
        if at + bytes > elst.end || !container.read_all_at(at, &mut entry[..bytes as usize]) {
            return None;
        }
        Some(if wide {
            Edit { lasts: big_endian(&entry[..8]) as i64, starts: big_endian(&entry[8..16]) as i64 }
        } else {
            Edit { lasts: big_endian(&entry[..4]) as i64, starts: i64::from(big_endian(&entry[4..8]) as u32 as i32) }
        })
    };
    let count = big_endian(&head[4..]) as u32;
    elst.into_iter().flat_map(move |elst| (0..count).map_while(move |index| entry(elst, index)))
}

/// What `sound`'s edit list says, at `rate` — the lead and the keep — or
/// None when it has none.
///
/// The edit that says it is the first that plays media; the empty ones
/// before it say how late the sound comes in ([held_back]).
fn sound_edit(container: &Container, sound: &MovieSound, rate: i32) -> Option<(i64, i64)> {
    if sound.movie.scale == 0 || sound.media_scale == 0 {
        return None;
    }
    let edit = edits(container, &sound.trak).find(|edit| edit.starts >= 0)?;
    let keep = if edit.lasts > 0 { ticks_to_frames(edit.lasts, sound.movie.scale, rate) } else { -1 };
    Some((ticks_to_frames(edit.starts, sound.media_scale, rate), keep))
}

/// How long the empty edits `trak`'s list opens with hold it back, in ticks
/// of the movie's clock.
fn held_back(container: &Container, trak: &Atom) -> i64 {
    let empty = edits(container, trak).take_while(|edit| edit.starts < 0);
    empty.fold(0, |held, edit| held.saturating_add(edit.lasts.max(0)))
}

/// How much later than its movie's pictures `sound` comes in, in frames at
/// `rate` ([Start::late]). None later: a sound with no pictures beside it,
/// which has nothing to be late to.
///
/// ⚠️THAN ITS PICTURES, not than the movie's clock: the pictures are counted
/// from their first, whatever their own list holds back before it
/// (native/video `movie_box.rs`, `media_start`), so a movie that holds both
/// back alike has them together. One whose pictures are held back longer
/// than its sound still has them that much early: only pictures shown later
/// would answer that, and a sound cut at its front would lose what is said
/// there.
///
/// 🚨**NOT WHERE IT IS LONGER THAN THE MOVIE SAYS IT RUNS**: every frame of
/// it is made here, of a number the file says and nothing behind it — a torn
/// list's 41 days would be written out as silence till the disk was full. A
/// movie that does not say how long it runs, as one written in fragments
/// does not, is believed.
fn late_by(container: &Container, sound: &MovieSound, rate: i32) -> i64 {
    let Some((pictures, _)) = tracks(container, sound.moov, b"vide").next() else { return 0 };
    let Clock { scale, lasts } = sound.movie;
    let late = held_back(container, &sound.trak).saturating_sub(held_back(container, &pictures)).max(0);
    if scale == 0 || (lasts > 0 && late as u64 > lasts) { 0 } else { ticks_to_frames(late, scale, rate) }
}

/// The next word of hexadecimal in `text` from `*at`, past the spaces
/// before it — -1 when none is there.
fn hex_word(text: &[u8], at: &mut usize) -> i64 {
    while *at < text.len() && text[*at] == b' ' {
        *at += 1;
    }
    let mut value: u64 = 0;
    let mut digits = 0;
    while let Some(digit) = text.get(*at).and_then(|&c| char::from(c).to_digit(16)) {
        value = value.wrapping_mul(16).wrapping_add(u64::from(digit));
        *at += 1;
        digits += 1;
    }
    if digits > 0 && digits <= 16 && value <= i64::MAX as u64 { value as i64 } else { -1 }
}

/// What the note iTunes leaves in `sound`'s movie says — the lead and the
/// keep — or None when it left none: an item of the movie's metadata
/// (`udta` · `meta` · `ilst`) named `iTunSMPB`, whose text is words of
/// hexadecimal — 0, the frames before the sound, the frames padded after
/// it, the sound's own length — counted in frames as decoded. iTunes and
/// Apple Music write it, and qaac and fdkaac as they come (⚠️known, not
/// measured here), with no edit list: such a movie took AAC's 1,024 off
/// where Apple's encoder put 2,112 — 1,088 frames early, 25 ms at 44.1 kHz.
///
/// ⚠️Asked only of a sound track without an edit list: the edit list is the
/// format's own place to say it, and the one every player plays by (this
/// engine's choice, 2026-10-15 — board
/// itunes-gapless-note-is-what-an-m4a-says).
fn itunes_note(container: &Container, sound: &MovieSound) -> Option<(i64, i64)> {
    let udta = box_find(container, sound.moov.body, sound.moov.end, b"udta")?;
    let meta = box_find(container, udta.body, udta.end, b"meta")?;
    let mut head = [0u8; 8];
    if !container.read_all_at(meta.body, &mut head) {
        return None;
    }
    // ISO's `meta` has four bytes of version and flags before its boxes and
    // QuickTime's none; either begins with its handler (`hdlr`).
    let boxes = if &head[4..] == b"hdlr" { meta.body } else { meta.body + 4 };
    let ilst = box_find(container, boxes, meta.end, b"ilst")?;
    let mut at = ilst.body;
    while let Some(item) = box_at(container, at, ilst.end) {
        at = item.end;
        // An item of a writer's own (`----`) is the kind with a `name`: it
        // holds that and its `data`, each with four bytes of version and
        // flags first — and `data` four of locale after them, before its
        // text.
        let mut said = [0u8; 8];
        let Some(name) = box_find(container, item.body, item.end, b"name") else { continue };
        if name.end - name.body != 4 + 8 || !container.read_all_at(name.body + 4, &mut said) || &said != b"iTunSMPB" {
            continue;
        }
        let Some(data) = box_find(container, item.body, item.end, b"data") else { continue };
        // The four words take 44 characters of it.
        let from = data.body + 8;
        let length = (data.end - from).min(64);
        let mut text = [0u8; 64];
        if length <= 0 || !container.read_all_at(from, &mut text[..length as usize]) {
            return None;
        }
        let text = &text[..length as usize];
        let mut at_text = 0;
        let mut words = [0i64; 4];
        for word in &mut words {
            *word = hex_word(text, &mut at_text);
            if *word < 0 {
                return None;
            }
        }
        // A length of 0 says none, as an edit's duration of 0 does.
        return Some((words[1], if words[3] > 0 { words[3] } else { -1 }));
    }
    None
}

/// Whether `sound` is MPEG-4 audio — its first sample description `mp4a`:
/// AAC, in every movie an animator hands this app (an MP3 carried that way
/// says so only deeper, in its decoder config, and is not looked for).
fn sound_is_aac(container: &Container, sound: &MovieSound) -> bool {
    let mut head = [0u8; 16];
    box_find(container, sound.stbl.body, sound.stbl.end, b"stsd").is_some_and(|stsd| {
        stsd.end - stsd.body >= 16 && container.read_all_at(stsd.body, &mut head) && &head[12..] == b"mp4a"
    })
}

/// The mark Media Foundation's sink writer leaves on every movie it writes:
/// a `uuid` box of the file's top level — straight after its `ftyp` on
/// every one measured — always this user type, the Windows version after it
/// (`10.0.26200.0` on the measured ones). Measured 2026-10-09 on this app's
/// exports and on the test movie; ffmpeg's movies carry none.
const MEDIA_FOUNDATION_MARK: [u8; 16] =
    [0x5C, 0xA7, 0x08, 0xFB, 0x32, 0x8E, 0x42, 0x05, 0xA8, 0x61, 0x65, 0x0E, 0xCA, 0x0A, 0x95, 0x96];

/// Whether Media Foundation wrote the `size` bytes of movie — by its mark.
fn written_by_media_foundation(container: &Container, size: i64) -> bool {
    let mut at = 0;
    while let Some(atom) = box_at(container, at, size) {
        at = atom.end;
        let mut user_type = [0u8; 16];
        if &atom.kind == b"uuid"
            && atom.end - atom.body >= 16
            && container.read_all_at(atom.body, &mut user_type)
            && user_type == MEDIA_FOUNDATION_MARK
        {
            return true;
        }
    }
    false
}

/// Whether `container` is a bare ADTS stream — AAC with no box to say
/// anything in — by its first frame header, behind an ID3 tag or not.
pub(crate) fn is_adts(container: &Container) -> bool {
    let mut head = [0u8; 2];
    container.read_at(past_id3(container), &mut head);
    // Twelve sync bits, then layer 00: an MPEG audio frame's layer is never
    // 00.
    head[0] == 0xFF && head[1] & 0xF6 == 0xF0
}

/// What the file says about a sound whose decoder does not read it — a
/// movie's, and a bare AAC stream's — into `start`: the decoders that know
/// their own file (the MP3 reader) said it as they opened.
pub(crate) fn container_start(container: &Container, rate: i32, start: &mut Start) {
    if head_is_a_movie_box(&container.head()) {
        // A movie says it in its edit list, or else in iTunes' note; one that
        // says nothing takes its format's standard, unless Media Foundation
        // wrote it (the law at the head of this file).
        let Some(sound) = first_sound(container, container.size()) else { return };
        start.late = late_by(container, &sound, rate);
        if let Some((lead, keep)) = sound_edit(container, &sound, rate).or_else(|| itunes_note(container, &sound)) {
            start.lead = lead;
            start.keep = keep;
        } else if !written_by_media_foundation(container, container.size()) && sound_is_aac(container, &sound) {
            start.lead = AAC_STANDARD_LEAD;
        }
    } else if is_adts(container) {
        start.lead = AAC_STANDARD_LEAD;
    }
}
